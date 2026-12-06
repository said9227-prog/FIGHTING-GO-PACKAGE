class_name MobileControls
extends Control
## Multitouch movement/look zones plus large touch-action buttons.
signal action_requested(action: StringName, value: Variant)

var move_vector := Vector2.ZERO
var fire_held := false
var aim_held := false
var run_enabled := false
var interact_held := false

var _look_delta := Vector2.ZERO
var _movement_touch := -1
var _look_touch := -1
var _ignored_touches: Dictionary = {}
var _stick_origin := Vector2.ZERO
var _stick_current := Vector2.ZERO
var _stick_base := Vector2.ZERO
var _stick_radius := 72.0
var _buttons: Array[Button] = []
var _left_handed := false

func _ready() -> void:
	name = "MobileControls"
	add_to_group("mobile_controls")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_handed = bool(SaveManager.get_setting("left_handed", false)) or int(SaveManager.get_setting("control_layout", 0)) == 1
	_build_buttons()
	get_viewport().size_changed.connect(_layout)
	_layout()

func _build_buttons() -> void:
	_add_action_button("FIRE", &"fire", Vector2(100, 82), true)
	_add_action_button("AIM", &"aim", Vector2(78, 68), true)
	_add_action_button("INTERACT", &"interact", Vector2(104, 64), true)
	_add_action_button("JUMP", &"jump", Vector2(76, 64))
	_add_action_button("RELOAD", &"reload", Vector2(82, 64))
	_add_action_button("CROUCH", &"crouch", Vector2(88, 64))
	_add_action_button("PRONE", &"prone", Vector2(82, 64))
	_add_action_button("RUN", &"run", Vector2(76, 64))
	_add_action_button("CAM", &"camera", Vector2(76, 64))
	for i: int in range(3):
		var button := UIStyle.button(str(i + 1), Vector2(58, 58))
		button.name = "Weapon%d" % (i + 1)
		button.pressed.connect(func() -> void:
			action_requested.emit(&"weapon", i)
			EffectsManager.play_ui_click()
		)
		add_child(button)
		_buttons.append(button)

func _add_action_button(text: String, action: StringName, minimum: Vector2, hold: bool = false) -> void:
	var button := UIStyle.button(text, minimum)
	button.name = String(action)
	if action == &"run":
		button.toggle_mode = true
		button.toggled.connect(func(enabled: bool) -> void:
			run_enabled = enabled
			EffectsManager.play_ui_click()
		)
	elif hold:
		button.button_down.connect(func() -> void:
			_set_hold(action, true)
		)
		button.button_up.connect(func() -> void:
			_set_hold(action, false)
		)
	else:
		button.pressed.connect(func() -> void:
			action_requested.emit(action, null)
			EffectsManager.play_ui_click()
		)
	add_child(button)
	_buttons.append(button)

func _set_hold(action: StringName, pressed: bool) -> void:
	match action:
		&"fire":
			fire_held = pressed
		&"aim":
			aim_held = pressed
		&"interact":
			interact_held = pressed
	if pressed:
		EffectsManager.play_ui_click()

func _layout() -> void:
	var size := get_viewport_rect().size
	var margin := UIStyle.safe_margin()
	_stick_radius = clampf(size.y * 0.105, 62.0, 84.0)
	_stick_base = Vector2(margin + _stick_radius, size.y - margin - _stick_radius)
	if _left_handed:
		_stick_base.x = size.x - _stick_base.x
	_stick_origin = _stick_base
	_stick_current = _stick_base
	_place("fire", Rect2(size.x - margin - 108, size.y - margin - 96, 108, 96))
	_place("aim", Rect2(size.x - margin - 208, size.y - margin - 82, 94, 76))
	_place("interact", Rect2(size.x - margin - 220, size.y - margin - 284, 110, 64))
	_place("jump", Rect2(size.x - margin - 112, size.y - margin - 210, 82, 68))
	_place("reload", Rect2(size.x - margin - 214, size.y - margin - 166, 92, 66))
	_place("crouch", Rect2(size.x - margin - 318, size.y - margin - 88, 98, 66))
	_place("prone", Rect2(size.x - margin - 320, size.y - margin - 168, 94, 66))
	_place("run", Rect2(size.x - margin - 104, margin + 98, 84, 64))
	_place("camera", Rect2(size.x - margin - 204, margin + 98, 90, 64))
	for i: int in range(3):
		var weapon := get_node_or_null("Weapon%d" % (i + 1)) as Button
		if weapon:
			weapon.position = Vector2(size.x - margin - 300 + i * 64, margin + 24)
			weapon.size = Vector2(58, 58)
	if _left_handed:
		for button: Button in _buttons:
			button.position.x = size.x - button.position.x - button.size.x
	queue_redraw()

func _place(node_name: String, rect: Rect2) -> void:
	var button := get_node_or_null(node_name) as Button
	if button:
		button.position = rect.position
		button.size = rect.size

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if _is_action_area(touch.position):
				_ignored_touches[touch.index] = true
				return
			if _is_movement_side(touch.position) and _movement_touch < 0:
				_movement_touch = touch.index
				_stick_origin = touch.position
				_stick_current = touch.position
			elif not _is_movement_side(touch.position) and _look_touch < 0:
				_look_touch = touch.index
		else:
			_ignored_touches.erase(touch.index)
			if touch.index == _movement_touch:
				_movement_touch = -1
				move_vector = Vector2.ZERO
				_stick_origin = _stick_base
				_stick_current = _stick_base
			if touch.index == _look_touch:
				_look_touch = -1
			queue_redraw()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _ignored_touches.has(drag.index):
			return
		if drag.index == _movement_touch:
			var offset := drag.position - _stick_origin
			move_vector = Vector2(offset.x / _stick_radius, offset.y / _stick_radius).limit_length(1.0)
			_stick_current = _stick_origin + move_vector * _stick_radius
			queue_redraw()
		elif drag.index == _look_touch:
			_look_delta += drag.relative

func consume_look() -> Vector2:
	var result := _look_delta
	_look_delta = Vector2.ZERO
	return result

func reset_inputs() -> void:
	fire_held = false
	aim_held = false
	interact_held = false
	run_enabled = false
	move_vector = Vector2.ZERO
	_movement_touch = -1
	_look_touch = -1

func _is_movement_side(position: Vector2) -> bool:
	var left_side := position.x < get_viewport_rect().size.x * 0.47
	return left_side if not _left_handed else not left_side

func _is_action_area(position: Vector2) -> bool:
	for button: Button in _buttons:
		if button.is_visible_in_tree() and button.get_global_rect().grow(5).has_point(position):
			return true
	return false

func _draw() -> void:
	var base_color := Color(0.65, 0.78, 0.49, 0.2)
	draw_circle(_stick_base, _stick_radius, base_color)
	draw_arc(_stick_base, _stick_radius, 0, TAU, 48, Color(0.75, 0.86, 0.6, 0.65), 2.0)
	var knob := _stick_current if _movement_touch >= 0 else _stick_base
	draw_circle(knob, _stick_radius * 0.42, Color(0.72, 0.83, 0.55, 0.5))
	draw_arc(knob, _stick_radius * 0.42, 0, TAU, 32, Color(0.9, 0.95, 0.78, 0.75), 2.0)