extends Control
## Minimal LAN-first main menu and access to persistent settings.

var status_label: Label
var soldier_name: LineEdit
var host_port: LineEdit
var join_address: LineEdit
var join_port: LineEdit
var settings_panel: CanvasLayer

func _ready() -> void:
	name = "MainMenu"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color(0.035, 0.05, 0.038)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := UIStyle.panel()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(minf(get_viewport_rect().size.x - 32.0, 790), 0)
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var title := UIStyle.label("FIGHTING GO", 46, Color(0.84, 0.92, 0.57))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var subtitle := UIStyle.label("OPERATION: DARK VILLAGE  |  2-PLAYER LAN CO-OP", 18, Color(0.72, 0.78, 0.65))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle)
	soldier_name = _line_edit("Soldier name", "Soldier")
	box.add_child(soldier_name)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 18)
	box.add_child(columns)
	var host_box := VBoxContainer.new()
	host_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_box.add_theme_constant_override("separation", 8)
	columns.add_child(host_box)
	host_box.add_child(UIStyle.label("PLAYER 1 — HOST", 22))
	host_box.add_child(UIStyle.label("Authoritative mission, enemies and health.", 14, Color(0.67, 0.73, 0.61)))
	host_port = _line_edit("UDP port", "24567")
	host_box.add_child(host_port)
	var host_button := UIStyle.button("HOST CO-OP", Vector2(280, 64))
	host_button.pressed.connect(_host)
	host_box.add_child(host_button)
	var join_box := VBoxContainer.new()
	join_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_box.add_theme_constant_override("separation", 8)
	columns.add_child(join_box)
	join_box.add_child(UIStyle.label("PLAYER 2 — JOIN", 22))
	join_box.add_child(UIStyle.label("Enter the host's hotspot IP shown in its lobby.", 14, Color(0.67, 0.73, 0.61)))
	join_address = _line_edit("Host IPv4 address", "192.168.43.1")
	join_box.add_child(join_address)
	join_port = _line_edit("UDP port", "24567")
	join_box.add_child(join_port)
	var join_button := UIStyle.button("JOIN HOST", Vector2(280, 64))
	join_button.pressed.connect(_join)
	join_box.add_child(join_button)
	status_label = UIStyle.label("Offline LAN only — no internet or account required.", 16, Color(0.7, 0.78, 0.64))
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(status_label)
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("separation", 12)
	box.add_child(bottom)
	var settings := UIStyle.button("SETTINGS", Vector2(160, 54))
	settings.pressed.connect(func() -> void:
		settings_panel.show_menu()
	)
	bottom.add_child(settings)
	var quit := UIStyle.button("QUIT", Vector2(130, 54))
	quit.pressed.connect(func() -> void:
		get_tree().quit()
	)
	bottom.add_child(quit)
	settings_panel = (load("res://ui/settings_menu.tscn") as PackedScene).instantiate() as CanvasLayer
	settings_panel.hide()
	settings_panel.closed.connect(func() -> void:
		settings_panel.hide()
	)
	add_child(settings_panel)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.connection_succeeded.connect(_on_connection_succeeded)
	NetworkManager.connection_status_changed.connect(_on_status)

func _line_edit(placeholder: String, value: String) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.text = value
	edit.max_length = 40
	edit.custom_minimum_size = Vector2(250, 48)
	edit.add_theme_font_size_override("font_size", 18)
	return edit

func _host() -> void:
	EffectsManager.play_ui_click()
	var port := _valid_port(host_port.text)
	if port < 0:
		_set_status("Port must be a number from 1024 to 65535.", true)
		return
	var error := NetworkManager.host_game(soldier_name.text, port)
	if error != OK:
		_set_status("Host failed: %s" % error_string(error), true)
		return
	_set_status("Server started. Open the lobby and share your LAN IP.", false)
	get_tree().change_scene_to_file("res://scenes/lobby.tscn")

func _join() -> void:
	EffectsManager.play_ui_click()
	var address := join_address.text.strip_edges()
	var port := _valid_port(join_port.text)
	if port < 0 or not _valid_ipv4(address):
		_set_status("Enter a valid IPv4 address and a port from 1024 to 65535.", true)
		return
	var error := NetworkManager.join_game(soldier_name.text, address, port)
	if error != OK:
		_set_status("Join failed: %s" % error_string(error), true)
		return
	_set_status("Connecting to %s:%d…" % [address, port], false)

func _valid_port(text: String) -> int:
	if not text.is_valid_int():
		return -1
	var value := text.to_int()
	return value if value >= 1024 and value <= 65535 else -1

func _valid_ipv4(address: String) -> bool:
	var parts := address.split(".")
	if parts.size() != 4:
		return false
	for part: String in parts:
		if not part.is_valid_int() or int(part) < 0 or int(part) > 255:
			return false
	return true

func _on_connection_succeeded() -> void:
	_set_status("Connected to host.", false)
	if get_tree().current_scene == self:
		get_tree().change_scene_to_file("res://scenes/lobby.tscn")

func _on_connection_failed(reason: String) -> void:
	_set_status(reason, true)

func _on_status(text: String) -> void:
	_set_status(text, false)

func _set_status(text: String, error: bool) -> void:
	status_label.text = text
	status_label.modulate = Color(1.0, 0.42, 0.3) if error else Color(0.7, 0.85, 0.62)