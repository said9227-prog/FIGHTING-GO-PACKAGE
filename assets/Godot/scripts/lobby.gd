extends Control
## Two-player lobby with hotspot address, identity and connection state.

var player_list: VBoxContainer
var status_label: Label
var ip_label: Label
var ready_button: Button
var start_button: Button

func _ready() -> void:
	name = "Lobby"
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
	box.custom_minimum_size = Vector2(minf(get_viewport_rect().size.x - 40.0, 680), 0)
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	box.add_child(UIStyle.label("CO-OP LOBBY", 38, Color(0.84, 0.92, 0.57)))
	box.add_child(UIStyle.label("OPERATION: DARK VILLAGE", 20))
	ip_label = UIStyle.label("", 20, Color(0.9, 0.88, 0.6))
	ip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(ip_label)
	status_label = UIStyle.label("", 17)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(status_label)
	box.add_child(HSeparator.new())
	box.add_child(UIStyle.label("CONNECTED SOLDIERS", 18))
	player_list = VBoxContainer.new()
	player_list.add_theme_constant_override("separation", 7)
	box.add_child(player_list)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	ready_button = UIStyle.button("READY", Vector2(170, 60))
	ready_button.pressed.connect(_toggle_ready)
	buttons.add_child(ready_button)
	start_button = UIStyle.button("START MISSION", Vector2(230, 60))
	start_button.pressed.connect(func() -> void:
		EffectsManager.play_ui_click()
		NetworkManager.start_match()
	)
	buttons.add_child(start_button)
	var disconnect := UIStyle.button("DISCONNECT", Vector2(180, 60))
	disconnect.pressed.connect(func() -> void:
		NetworkManager.disconnect_to_menu()
	)
	buttons.add_child(disconnect)
	NetworkManager.profiles_changed.connect(_refresh)
	NetworkManager.connection_status_changed.connect(_on_status)
	NetworkManager.peer_disconnected_notice.connect(_on_peer_disconnected)
	NetworkManager.reconnecting.connect(func(attempt: int, maximum: int) -> void:
		_on_status("Host link lost. Reconnection attempt %d/%d…" % [attempt, maximum])
	)
	_refresh()

func _refresh() -> void:
	var addresses := NetworkManager.get_lan_addresses()
	var address_text := ", ".join(addresses)
	ip_label.text = "HOST ADDRESS: %s  |  UDP PORT: %d" % [address_text, NetworkManager.reconnect_port if NetworkManager.reconnect_port > 0 else NetworkManager.DEFAULT_PORT]
	if NetworkManager.is_host:
		ip_label.text += "\nPlayer 2 must enter one of these addresses (not 127.0.0.1)."
	else:
		ip_label.text += "\nConnected host peer: 1. This device is player %d." % multiplayer.get_unique_id()
	for child: Node in player_list.get_children():
		child.queue_free()
	for peer_id: int in NetworkManager.profiles:
		var profile: Dictionary = NetworkManager.profiles[peer_id]
		var ready := bool(profile.get("ready", false))
		var identity := "HOST" if peer_id == 1 else "CLIENT"
		var row := UIStyle.label("%s  |  %s  |  peer %d  |  %s" % [str(profile.get("name", "Soldier")), identity, peer_id, "READY" if ready else "NOT READY"], 19)
		row.modulate = Color(0.75, 0.9, 0.58) if ready else Color(0.9, 0.72, 0.45)
		player_list.add_child(row)
	ready_button.visible = not NetworkManager.is_host
	ready_button.text = "READY" if not bool(NetworkManager.local_profile.get("ready", false)) else "CANCEL READY"
	start_button.visible = NetworkManager.is_host
	start_button.disabled = NetworkManager.profiles.is_empty()
	_on_status("Host may start solo for testing; two players are required for the intended co-op mission.")

func _toggle_ready() -> void:
	EffectsManager.play_ui_click()
	var ready := not bool(NetworkManager.local_profile.get("ready", false))
	NetworkManager.set_local_ready(ready)
	_refresh()

func _on_status(text: String) -> void:
	if is_instance_valid(status_label):
		status_label.text = text

func _on_peer_disconnected(player_name: String) -> void:
	_on_status("%s disconnected. Host remains available for reconnection." % player_name)