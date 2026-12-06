extends Control
## Server-authored success/failure results and host-controlled restart.

var restarting := false

func _ready() -> void:
	name = "Results"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var payload := MissionManager.last_result
	var success := bool(payload.get("success", false))
	var background := ColorRect.new()
	background.color = Color(0.025, 0.04, 0.028) if success else Color(0.055, 0.025, 0.02)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := UIStyle.panel()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(minf(get_viewport_rect().size.x - 40.0, 610), 0)
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(UIStyle.label("MISSION SUCCESS" if success else "MISSION FAILED", 42, Color(0.78, 0.94, 0.48) if success else Color(1.0, 0.38, 0.25)))
	box.add_child(UIStyle.label(str(payload.get("reason", "")), 19))
	box.add_child(HSeparator.new())
	box.add_child(UIStyle.label("Time: %s" % str(payload.get("formatted_time", "00:00")), 21))
	box.add_child(UIStyle.label("Hostiles eliminated: %d" % int(payload.get("kills", 0)), 19))
	box.add_child(UIStyle.label("Accuracy: %.1f%%  (%d/%d)" % [float(payload.get("accuracy", 0.0)), int(payload.get("shots_hit", 0)), int(payload.get("shots_fired", 0))], 19))
	box.add_child(UIStyle.label("Revives: %d  |  Checkpoint: %s" % [int(payload.get("revives", 0)), str(payload.get("checkpoint", "insertion"))], 19))
	if not success:
		box.add_child(UIStyle.label("Restart restores the last server checkpoint.", 17, Color(0.82, 0.7, 0.5)))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	if NetworkManager.is_host:
		var restart := UIStyle.button("RESTART CHECKPOINT" if not success else "PLAY AGAIN", Vector2(260, 62))
		restart.pressed.connect(func() -> void:
			if restarting:
				return
			restarting = true
			if success:
				MissionManager.restart_mission()
			else:
				MissionManager.restart_from_checkpoint()
		)
		buttons.add_child(restart)
	else:
		box.add_child(UIStyle.label("Waiting for the host to restart…", 17, Color(0.7, 0.8, 0.65)))
	var menu := UIStyle.button("DISCONNECT", Vector2(190, 62))
	menu.pressed.connect(func() -> void:
		NetworkManager.disconnect_to_menu()
	)
	buttons.add_child(menu)
	EffectsManager.play_ui_click()
	if success and EffectsManager.stream("res://assets/audio/mission_success.wav"):
		_play_result_sound("res://assets/audio/mission_success.wav")
	elif not success and EffectsManager.stream("res://assets/audio/mission_fail.wav"):
		_play_result_sound("res://assets/audio/mission_fail.wav")

func _play_result_sound(path: String) -> void:
	var player := AudioStreamPlayer.new()
	player.stream = EffectsManager.stream(path)
	player.bus = "Music"
	add_child(player)
	player.play()