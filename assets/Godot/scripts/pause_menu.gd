extends CanvasLayer
## In-mission pause panel. LAN simulation deliberately continues while open.

var settings_panel: CanvasLayer

func _ready() -> void:
	layer = 25
	var shade := ColorRect.new()
	shade.color = Color(0.005, 0.008, 0.006, 0.72)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := UIStyle.panel()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(360, 0)
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	box.add_child(UIStyle.label("PAUSED", 34))
	var resume := UIStyle.button("RESUME", Vector2(300, 62))
	resume.pressed.connect(hide_menu)
	box.add_child(resume)
	var settings := UIStyle.button("SETTINGS", Vector2(300, 62))
	settings.pressed.connect(func() -> void:
		settings_panel.show_menu()
	)
	box.add_child(settings)
	if NetworkManager.is_host:
		var checkpoint := UIStyle.button("RESTART CHECKPOINT", Vector2(300, 62))
		checkpoint.pressed.connect(func() -> void:
			hide_menu()
			MissionManager.restart_from_checkpoint()
		)
		box.add_child(checkpoint)
	var disconnect := UIStyle.button("DISCONNECT", Vector2(300, 62))
	disconnect.pressed.connect(func() -> void:
		NetworkManager.disconnect_to_menu()
	)
	box.add_child(disconnect)
	box.add_child(UIStyle.label("LAN continues while this menu is open.", 14, Color(0.68, 0.74, 0.63)))
	settings_panel = (load("res://ui/settings_menu.tscn") as PackedScene).instantiate() as CanvasLayer
	settings_panel.hide()
	settings_panel.closed.connect(func() -> void:
		settings_panel.hide()
	)
	add_child(settings_panel)

func show_menu() -> void:
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func hide_menu() -> void:
	hide()
	if settings_panel:
		settings_panel.hide()
	if not DisplayServer.is_touchscreen_available():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED