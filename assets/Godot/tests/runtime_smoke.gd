extends SceneTree
## Headless runtime smoke test. This does not replace two-device LAN testing.

var failures: PackedStringArray = PackedStringArray()

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var network: Node = root.get_node_or_null("NetworkManager")
	if network == null:
		_fail("NetworkManager autoload missing")
		_finish()
		return
	var host_error := int(network.call("host_game", "SmokeHost", 26789))
	if host_error != OK:
		_fail("ENet host creation failed: %s" % error_string(host_error))
		_finish()
		return
	var scene: Node = load("res://scenes/gameplay.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	for frame: int in range(45):
		await process_frame
	var players: Node = scene.get_node_or_null("Players")
	var enemies: Node = scene.get_node_or_null("Enemies")
	_expect(players != null and players.get_child_count() == 1, "Host player was spawned")
	_expect(enemies != null and enemies.get_child_count() == 8, "Eight enemies were spawned")
	var player: Node = network.call("get_player_node", 1)
	_expect(player != null, "Authoritative host player lookup works")
	if is_instance_valid(player):
		_expect(player.get("camera_rig") != null and player.get("camera_rig").get("camera") != null, "FPS/TPS camera rig exists")
		_expect(player.get("weapon_controller") != null and player.get("weapon_controller").get("weapons").size() == 3, "Three data-driven weapons loaded")
		_expect(player.get("animation_player") != null, "Rigged soldier AnimationPlayer imported")
		var animation_player: AnimationPlayer = player.get("animation_player")
		if animation_player:
			_expect(animation_player.has_animation(&"idle"), "Idle skeletal animation imported")
			_expect(animation_player.has_animation(&"walk"), "Walk skeletal animation imported")
	if enemies and enemies.get_child_count() > 0:
		var enemy: Node = enemies.get_child(0)
		_expect(enemy is EnemyAI, "Enemy uses EnemyAI state machine")
		var mission: Node = root.get_node("MissionManager")
		var before := int(mission.get("enemies_remaining"))
		enemy.call("take_damage", 1000.0, enemy.global_position, 1, true)
		await process_frame
		_expect(int(mission.get("enemies_remaining")) == maxi(0, before - 1), "Host damage updates mission elimination count")
	var save_manager: Node = root.get_node("SaveManager")
	_expect(save_manager.call("get_setting", "graphics_quality", -1) in [0, 1, 2], "Saved graphics setting validates")
	network.call("close_connection", false)
	scene.queue_free()
	await process_frame
	_finish()

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		_fail(message)

func _fail(message: String) -> void:
	failures.append(message)
	printerr("FAIL: " + message)

func _finish() -> void:
	if failures.is_empty():
		print("RUNTIME_SMOKE_OK")
		quit(0)
	else:
		printerr("RUNTIME_SMOKE_FAILED: %d" % failures.size())
		quit(1)