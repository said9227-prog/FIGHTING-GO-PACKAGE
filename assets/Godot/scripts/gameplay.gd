extends Node3D
## Gameplay scene composition and server-owned player/enemy spawning.

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const ENEMY_SCENE := preload("res://scenes/enemy.tscn")

@onready var players: Node3D = $Players
@onready var enemies: Node3D = $Enemies
@onready var pause_menu: CanvasLayer = $PauseMenu

var _enemy_spawn_complete := false

func _ready() -> void:
	_create_world_environment()
	_create_sun()
	_start_ambient_audio()
	pause_menu.hide_menu()
	if multiplayer.is_server():
		NetworkManager.profiles_changed.connect(_ensure_players)
		multiplayer.peer_connected.connect(_on_peer_connected)
		var count := MissionManager.prepare_server_scene()
		_ensure_players()
		if not _enemy_spawn_complete:
			_spawn_enemies(count)
		_enemy_spawn_complete = true
		MissionManager.begin_mission.call_deferred()
	else:
		MissionManager.request_mission_state.rpc_id(1)

func _on_peer_connected(_peer_id: int) -> void:
	_ensure_players.call_deferred()

func _ensure_players() -> void:
	if not multiplayer.is_server() or not NetworkManager.is_host or NetworkManager.peer == null:
		return
	for peer_id: int in NetworkManager.profiles:
		if players.has_node(str(peer_id)):
			continue
		var player := PLAYER_SCENE.instantiate() as PlayerController
		player.name = str(peer_id)
		player.display_name = str(NetworkManager.profiles[peer_id].get("name", "Soldier"))
		player.position = Vector3(-1.4 if peer_id == 1 else 1.4, 0.08, 50.0)
		player.set_multiplayer_authority(peer_id, true)
		players.add_child(player, true)
	# Host owns mission and has a short spawn safety window.

func _spawn_enemies(count: int) -> void:
	var spawn_positions: Array[Vector3] = [
		Vector3(0, 0, 24), Vector3(-7, 0, 14), Vector3(8, 0, 7),
		Vector3(-8, 0, -5), Vector3(9, 0, -16), Vector3(0, 0, -27),
		Vector3(19, 0, 7), Vector3(-19, 0, 4), Vector3(4, 0, -37),
		Vector3(-16, 0, -34),
	]
	var patrol_nodes: Array[Node3D] = []
	for node: Node in get_tree().get_nodes_in_group("patrol_points"):
		if node is Node3D:
			patrol_nodes.append(node)
	for i: int in range(mini(count, spawn_positions.size())):
		var enemy := ENEMY_SCENE.instantiate() as EnemyAI
		enemy.name = "Enemy%02d" % (i + 1)
		enemy.position = spawn_positions[i]
		enemy.patrol_points = patrol_nodes
		enemies.add_child(enemy, true)

func _create_world_environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	world.add_to_group("quality_environment")
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.22, 0.31, 0.39)
	sky_material.sky_horizon_color = Color(0.66, 0.63, 0.49)
	sky_material.ground_bottom_color = Color(0.13, 0.15, 0.11)
	sky_material.ground_horizon_color = Color(0.42, 0.4, 0.3)
	sky_material.sun_angle_max = 18.0
	sky_material.sun_curve = 0.12
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.65
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.05
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.51, 0.55, 0.46)
	environment.fog_density = 0.006
	environment.fog_sky_affect = 0.25
	environment.glow_enabled = false
	environment.ssao_enabled = false
	world.environment = environment
	add_child(world)
	GameManager.apply_graphics.call_deferred()

func _create_sun() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-52, -32, 0)
	sun.light_color = Color(1.0, 0.91, 0.75)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 65.0
	sun.add_to_group("quality_lights")
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-25, 140, 0)
	fill.light_energy = 0.16
	fill.shadow_enabled = false
	add_child(fill)

func _start_ambient_audio() -> void:
	var player := AudioStreamPlayer.new()
	player.name = "WindAmbience"
	player.bus = "Ambient"
	player.volume_db = -8.0
	var wind := EffectsManager.stream("res://assets/audio/wind_loop.wav")
	if wind is AudioStreamWAV:
		(wind as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(wind as AudioStreamWAV).loop_begin = 0
		(wind as AudioStreamWAV).loop_end = 22050 * 8
	player.stream = wind
	add_child(player)
	player.play()