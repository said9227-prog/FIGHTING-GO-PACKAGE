extends CanvasLayer
## Responsive landscape HUD, teammate/network state and revive feedback.

var root: Control
var health_bar: ProgressBar
var health_label: Label
var ammo_label: Label
var weapon_label: Label
var objective_label: Label
var progress_bar: ProgressBar
var teammate_label: Label
var network_label: Label
var revive_bar: ProgressBar
var revive_label: Label
var camera_label: Label
var hit_marker: Label
var fps_label: Label
var mobile: MobileControls
var _update_elapsed := 0.0
var _local_player: PlayerController

func _ready() -> void:
	name = "HUD"
	layer = 10
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	mobile = MobileControls.new()
	root.add_child(mobile)
	_build_hud()
	NetworkManager.revive_progress_synchronized.connect(_on_revive_progress)
	MissionManager.objective_changed.connect(_on_objective_changed)
	_layout()
	get_viewport().size_changed.connect(_layout)

func _build_hud() -> void:
	health_label = UIStyle.label("100", 22)
	root.add_child(health_label)
	health_bar = UIStyle.progress_bar(Color(0.45, 0.76, 0.28))
	root.add_child(health_bar)
	teammate_label = UIStyle.label("TEAMMATE: waiting", 17)
	root.add_child(teammate_label)
	objective_label = UIStyle.label(MissionManager.get_objective_text(), 20, Color(0.94, 0.91, 0.69))
	objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(objective_label)
	progress_bar = UIStyle.progress_bar(Color(0.71, 0.66, 0.31))
	root.add_child(progress_bar)
	network_label = UIStyle.label("LAN", 15, Color(0.72, 0.84, 0.69))
	root.add_child(network_label)
	ammo_label = UIStyle.label("30 / 150", 30)
	root.add_child(ammo_label)
	weapon_label = UIStyle.label("AK-47", 18)
	root.add_child(weapon_label)
	camera_label = UIStyle.label("FPS", 16)
	root.add_child(camera_label)
	revive_label = UIStyle.label("REVIVING TEAMMATE", 20, Color(0.95, 0.9, 0.45))
	revive_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	revive_label.visible = false
	root.add_child(revive_label)
	revive_bar = UIStyle.progress_bar(Color(0.9, 0.75, 0.2))
	revive_bar.visible = false
	root.add_child(revive_bar)
	hit_marker = UIStyle.label("×", 36, Color(1.0, 0.8, 0.35))
	hit_marker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hit_marker.modulate.a = 0.0
	root.add_child(hit_marker)
	fps_label = UIStyle.label("", 14, Color(0.7, 0.8, 0.65))
	root.add_child(fps_label)
	var pause_button := UIStyle.button("Ⅱ", Vector2(62, 58))
	pause_button.name = "PauseButton"
	pause_button.pressed.connect(toggle_pause)
	root.add_child(pause_button)

func _layout() -> void:
	var size := get_viewport().get_visible_rect().size
	var margin := UIStyle.safe_margin()
	health_label.position = Vector2(margin, margin)
	health_bar.position = Vector2(margin, margin + 30)
	health_bar.custom_minimum_size = Vector2(clampf(size.x * 0.18, 190, 280), 20)
	health_bar.size = health_bar.custom_minimum_size
	teammate_label.position = Vector2(margin, margin + 58)
	var objective_width := clampf(size.x * 0.38, 340, 600)
	objective_label.position = Vector2((size.x - objective_width) * 0.5, margin)
	objective_label.size = Vector2(objective_width, 60)
	progress_bar.position = Vector2((size.x - 220) * 0.5, margin + 62)
	progress_bar.size = Vector2(220, 12)
	network_label.position = Vector2(size.x * 0.58, margin)
	ammo_label.position = Vector2(size.x - margin - 190, size.y - margin - 350)
	weapon_label.position = Vector2(size.x - margin - 190, size.y - margin - 318)
	camera_label.position = Vector2(size.x - margin - 190, size.y - margin - 292)
	revive_label.position = Vector2((size.x - 360) * 0.5, size.y * 0.62)
	revive_label.size = Vector2(360, 30)
	revive_bar.position = Vector2((size.x - 300) * 0.5, size.y * 0.62 + 34)
	revive_bar.size = Vector2(300, 20)
	hit_marker.position = Vector2(size.x * 0.5 - 18, size.y * 0.5 - 24)
	hit_marker.size = Vector2(36, 48)
	fps_label.position = Vector2(size.x - margin - 110, size.y - margin - 24)
	var pause := root.get_node_or_null("PauseButton") as Button
	if pause:
		pause.position = Vector2(size.x - margin - 66, margin)

func _process(delta: float) -> void:
	_update_elapsed += delta
	if _update_elapsed < 0.08:
		return
	_update_elapsed = 0.0
	_find_local_player()
	if is_instance_valid(_local_player):
		health_bar.value = _local_player.health
		health_label.text = "%d  %s" % [ceili(_local_player.health), "DOWN" if _local_player.is_downed else "HP"]
		health_bar.modulate = Color(1.0, 0.3, 0.2) if _local_player.health < 30.0 else Color.WHITE
		ammo_label.text = _local_player.weapon_controller.get_ammo_text()
		weapon_label.text = _local_player.weapon_controller.current_weapon().display_name if _local_player.weapon_controller.current_weapon() else "UNARMED"
		camera_label.text = "%s  |  %s" % [_local_player.get_camera_mode_text(), "AIM" if _local_player.is_aiming else "HIP"]
	_update_teammate()
	progress_bar.value = MissionManager.get_progress() * 100.0
	network_label.text = _network_text()
	fps_label.visible = bool(SaveManager.get_setting("show_fps", false))
	if fps_label.visible:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	hit_marker.modulate.a = maxf(0.0, hit_marker.modulate.a - delta * 2.0)

func _find_local_player() -> void:
	if is_instance_valid(_local_player):
		return
	for node: Node in get_tree().get_nodes_in_group("players"):
		var candidate := node as PlayerController
		if candidate and candidate.is_multiplayer_authority():
			_local_player = candidate
			candidate.health_changed.connect(_on_local_health_changed)
			return

func _update_teammate() -> void:
	var found := false
	for node: Node in get_tree().get_nodes_in_group("players"):
		var teammate := node as PlayerController
		if teammate == null or teammate == _local_player:
			continue
		found = true
		var status := "DOWN - REVIVE" if teammate.is_downed else ("KIA" if teammate.is_dead else "%d HP" % ceili(teammate.health))
		teammate_label.text = "%s: %s" % [teammate.display_name, status]
		teammate_label.modulate = Color(1.0, 0.35, 0.25) if teammate.is_downed or teammate.is_dead else Color(0.92, 0.95, 0.88)
	if not found:
		teammate_label.text = "TEAMMATE: not connected"
		teammate_label.modulate = Color(0.8, 0.75, 0.5)

func _network_text() -> String:
	if NetworkManager.is_host:
		return "HOST | UDP %d | %d/2 | %s" % [NetworkManager.reconnect_port if NetworkManager.reconnect_port > 0 else NetworkManager.DEFAULT_PORT, NetworkManager.profiles.size(), "MISSION ACTIVE" if MissionManager.mission_active else "SYNC"]
	return "CLIENT | HOST PEER 1 | %d/2%s" % [NetworkManager.profiles.size(), " | RECONNECTING" if NetworkManager.reconnect_countdown > 0 else ""]

func toggle_pause() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var pause_menu := scene.get_node_or_null("PauseMenu")
	if pause_menu:
		if pause_menu.visible:
			pause_menu.hide_menu()
		else:
			pause_menu.show_menu()

func _on_revive_progress(_target_peer: int, progress: float) -> void:
	revive_bar.visible = progress > 0.0 and progress < 1.0
	revive_label.visible = revive_bar.visible
	revive_bar.value = progress * 100.0

func _on_objective_changed(_stage: int, text: String) -> void:
	objective_label.text = text

func _on_local_health_changed(_peer_id: int, _health: float, _downed: bool) -> void:
	if _health < 100.0:
		hit_marker.modulate.a = 0.9