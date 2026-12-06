extends Node
## Normal-startup runtime test scene; run with the positional scene argument.

var failures: PackedStringArray = PackedStringArray()

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var host_error := NetworkManager.host_game("SmokeHost", 26789)
	if host_error != OK:
		_fail("ENet host creation failed: %s" % error_string(host_error))
		_finish()
		return
	var gameplay: Node = load("res://scenes/gameplay.tscn").instantiate()
	get_tree().root.add_child(gameplay)
	get_tree().current_scene = gameplay
	for frame: int in range(45):
		await get_tree().process_frame
	var players: Node = gameplay.get_node_or_null("Players")
	var enemies: Node = gameplay.get_node_or_null("Enemies")
	_expect(players != null and players.get_child_count() == 1, "Host player was spawned")
	_expect(enemies != null and enemies.get_child_count() == 5, "Five mobile-optimized enemies were spawned")
	var player := NetworkManager.get_player_node(1)
	_expect(player != null, "Authoritative host player lookup works")
	if is_instance_valid(player):
		_expect(player.camera_rig != null and player.camera_rig.camera != null, "FPS/TPS camera rig exists")
		_expect(player.weapon_controller != null and player.weapon_controller.weapons.size() == 3, "Three data-driven weapons loaded")
		_expect(player.animation_player != null, "Rigged soldier AnimationPlayer imported")
		if player.animation_player:
			_expect(player.animation_player.has_animation(&"idle"), "Idle skeletal animation imported")
			_expect(player.animation_player.has_animation(&"walk"), "Walk skeletal animation imported")
		# Exercise actual CharacterBody3D movement in the headless CI smoke test.
		var spawn_position: Vector3 = player.global_position
		Input.action_press("move_forward")
		for frame: int in range(36):
			await get_tree().physics_frame
		Input.action_release("move_forward")
		_expect(player.global_position.distance_to(spawn_position) > 0.25, "Player movement advances without physics errors")
		player.weapon_controller.switch_slot(1)
		_expect(player.weapon_controller.current_slot == 1, "Weapon switching works")
		player.camera_rig.toggle_mode()
		_expect(not player.camera_rig.is_first_person(), "FPS/TPS switching works")
	if enemies and enemies.get_child_count() > 0:
		var enemy := enemies.get_child(0) as EnemyAI
		_expect(enemy != null, "Enemy uses EnemyAI state machine")
		if enemy:
			var before := int(MissionManager.enemies_remaining)
			enemy.take_damage(1000.0, enemy.global_position, 1, true)
			await get_tree().process_frame
			_expect(int(MissionManager.enemies_remaining) == maxi(0, before - 1), "Host damage updates mission elimination count")
	_expect(SaveManager.get_setting("graphics_quality", -1) in [0, 1, 2], "Saved graphics setting validates")
	if NetworkManager.peer:
		NetworkManager.peer.close()
	NetworkManager.peer = null
	multiplayer.multiplayer_peer = null
	NetworkManager.is_host = false
	gameplay.queue_free()
	await get_tree().process_frame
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
		get_tree().quit(0)
	else:
		printerr("RUNTIME_SMOKE_FAILED: %d" % failures.size())
		get_tree().quit(1)