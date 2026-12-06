class_name EnemyAI
extends CharacterBody3D
## Host-authoritative finite-state machine with NavigationAgent3D movement.

enum State { IDLE, PATROL, DETECTION, INVESTIGATE, CHASE, ATTACK, COVER, SEARCH, DEAD }

const SOLDIER_SCENE := preload("res://assets/models/characters/soldier.glb")
const DEFAULT_DATA := preload("res://resources/enemies/militia_rifle.tres")

@export var data: EnemyData
@export var patrol_points: Array[Node3D] = []

var health := 100.0
var state: int = State.IDLE
var target: PlayerController
var last_known_position := Vector3.ZERO
var target_visible := false
var state_timer := 1.0
var perception_elapsed := 0.0
var _repath_elapsed := 0.0
var _last_navigation_target := Vector3(INF, INF, INF)
var attack_cooldown := 0.0
var sync_elapsed := 0.0
var patrol_index := 0
var cover_point: Node3D
var animation_state: StringName = &"idle"
var animation_player: AnimationPlayer
var remote_position := Vector3.ZERO
var remote_yaw := 0.0
var remote_animation: StringName = &"idle"
var remote_health := 100.0
var dead := false
var _death_reported := false
var health_label: Label3D

@onready var navigation_agent: NavigationAgent3D = $NavigationAgent3D
@onready var visual_root: Node3D = $VisualRoot

func _ready() -> void:
	if data == null:
		data = DEFAULT_DATA
	health = data.max_health
	remote_health = health
	add_to_group("enemies")
	collision_layer = 4
	collision_mask = 1 | 2
	set_multiplayer_authority(1)
	_build_visual()
	navigation_agent.path_desired_distance = 0.55
	navigation_agent.target_desired_distance = 0.75
	navigation_agent.avoidance_enabled = false
	state_timer = randf_range(0.3, 1.4)
	last_known_position = global_position
	remote_position = global_position
	remote_yaw = rotation.y
	if patrol_points.is_empty():
		for node: Node in get_tree().get_nodes_in_group("patrol_points"):
			if node is Node3D:
				patrol_points.append(node)

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		_update_remote(delta)
		return
	if state == State.DEAD:
		return
	attack_cooldown = maxf(0.0, attack_cooldown - delta)
	perception_elapsed += delta
	if perception_elapsed >= 0.32:
		perception_elapsed = 0.0
		_update_perception()
	_run_state(delta)
	_update_animation()
	sync_elapsed += delta
	if sync_elapsed >= 0.1:
		sync_elapsed = 0.0
		_sync_replica.rpc(global_position, rotation.y, health, state, animation_state)

func take_damage(amount: float, hit_position: Vector3, _attacker_peer: int, headshot: bool) -> void:
	if not multiplayer.is_server() or dead:
		return
	var applied := amount * (data_headshot_multiplier() if headshot else 1.0)
	health = maxf(0.0, health - applied)
	_update_health_label(health)
	last_known_position = hit_position
	if target == null:
		state = State.INVESTIGATE
		state_timer = data.investigate_seconds
	if health <= 0.0:
		_die()
	else:
		_sync_replica.rpc(global_position, rotation.y, health, state, animation_state)

func data_headshot_multiplier() -> float:
	return 2.0

func get_visibility_factor() -> float:
	return 0.8

func _die() -> void:
	if _death_reported:
		return
	_death_reported = true
	dead = true
	state = State.DEAD
	velocity = Vector3.ZERO
	collision_layer = 0
	collision_mask = 1
	animation_state = &"die"
	_set_animation(&"die")
	GameManager.match_stats["kills"] = int(GameManager.match_stats["kills"]) + 1
	MissionManager.on_enemy_killed(str(name))
	_sync_death.rpc()
	_sync_replica.rpc(global_position, rotation.y, 0.0, State.DEAD, &"die")
	get_tree().create_timer(7.0).timeout.connect(queue_free)

func _run_state(delta: float) -> void:
	match state:
		State.IDLE:
			_apply_gravity(delta)
			move_and_slide()
			state_timer -= delta
			if state_timer <= 0.0:
				state = State.PATROL
		State.PATROL:
			if patrol_points.is_empty():
				state = State.IDLE
				state_timer = 1.5
				return
			patrol_index %= patrol_points.size()
			var point := patrol_points[patrol_index]
			if is_instance_valid(point):
				if global_position.distance_to(point.global_position) < 1.4:
					patrol_index = (patrol_index + 1) % patrol_points.size()
					state = State.IDLE
					state_timer = randf_range(0.5, 1.8)
				else:
					_move_to(point.global_position, data.walk_speed, delta)
		State.DETECTION:
			_face_target(3.0)
			_apply_gravity(delta)
			move_and_slide()
			state_timer -= delta
			if state_timer <= 0.0:
				state = State.ATTACK if target_visible else State.INVESTIGATE
		State.INVESTIGATE:
			if target_visible:
				state = State.CHASE
				return
			if global_position.distance_to(last_known_position) > 1.25:
				_move_to(last_known_position, data.walk_speed * 1.25, delta)
			else:
				velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
				velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
				rotate_y(delta * 0.8)
				_apply_gravity(delta)
				move_and_slide()
			state_timer -= delta
			if state_timer <= 0.0:
				state = State.SEARCH
				state_timer = data.search_seconds
		State.CHASE:
			if target == null or not is_instance_valid(target):
				state = State.SEARCH
				state_timer = data.search_seconds
				return
			last_known_position = target.global_position
			var distance := global_position.distance_to(target.global_position)
			if target_visible and distance <= data.attack_range:
				state = State.ATTACK
			elif distance > data.preferred_range:
				_move_to(target.global_position, data.chase_speed, delta)
			else:
				_face_target(5.0)
				_apply_gravity(delta)
				move_and_slide()
		State.ATTACK:
			if target == null or not is_instance_valid(target) or target.is_downed or target.is_dead:
				target = null
				state = State.SEARCH
				state_timer = data.search_seconds
				return
			_face_target(6.0)
			velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
			_apply_gravity(delta)
			move_and_slide()
			if health / data.max_health <= data.cover_health_ratio:
				cover_point = _find_cover_point()
				if cover_point:
					state = State.COVER
					state_timer = 2.2
					return
			if not target_visible:
				state = State.INVESTIGATE
				state_timer = data.investigate_seconds
			elif global_position.distance_to(target.global_position) > data.attack_range:
				state = State.CHASE
			elif attack_cooldown <= 0.0:
				attack_cooldown = data.attack_interval * randf_range(0.85, 1.2)
				_server_attack()
		State.COVER:
			if not is_instance_valid(cover_point):
				state = State.ATTACK
				return
			if global_position.distance_to(cover_point.global_position) > 1.0:
				_move_to(cover_point.global_position, data.chase_speed, delta)
			else:
				velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
				velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
				_apply_gravity(delta)
				move_and_slide()
			state_timer -= delta
			if state_timer <= 0.0:
				state = State.ATTACK
		State.SEARCH:
			rotate_y(delta * 0.65)
			velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
			_apply_gravity(delta)
			move_and_slide()
			state_timer -= delta
			if state_timer <= 0.0:
				target = null
				state = State.PATROL

func _update_perception() -> void:
	var best_target: PlayerController
	var best_distance := INF
	for node: Node in get_tree().get_nodes_in_group("players"):
		var candidate := node as PlayerController
		if candidate == null or candidate.is_downed or candidate.is_dead:
			continue
		if float(NetworkManager.server_health.get(candidate.peer_id, candidate.health)) <= 0.0:
			continue
		var distance := global_position.distance_to(candidate.global_position)
		var visibility := 1.0
		match candidate.stance:
			PlayerController.Stance.CROUCHED:
				visibility = 0.68
			PlayerController.Stance.PRONE:
				visibility = 0.4
		var detected_range := data.detection_range * visibility
		if distance > detected_range and distance > data.hearing_range:
			continue
		var to_candidate := (candidate.global_position - global_position).normalized()
		var forward := -global_transform.basis.z.normalized()
		var in_fov := rad_to_deg(acos(clampf(forward.dot(to_candidate), -1.0, 1.0))) <= data.detection_angle_degrees * 0.5
		var heard := distance <= data.hearing_range and Vector2(candidate.velocity.x, candidate.velocity.z).length() > 3.8
		var visible := distance <= detected_range and in_fov and _has_line_of_sight(candidate)
		if (visible or heard) and distance < best_distance:
			best_target = candidate
			best_distance = distance
	if best_target:
		var reacquired := target != best_target or not target_visible
		target = best_target
		target_visible = true
		last_known_position = best_target.global_position
		if reacquired:
			state = State.DETECTION
			state_timer = data.reaction_seconds
			MissionManager.on_patrol_detected()
	elif target != null and target_visible:
		last_known_position = target.global_position
		target_visible = false
		state = State.INVESTIGATE
		state_timer = data.investigate_seconds
	elif state in [State.DETECTION, State.ATTACK, State.CHASE]:
		state = State.INVESTIGATE
		state_timer = data.investigate_seconds

func _has_line_of_sight(candidate: Node3D) -> bool:
	var origin := global_position + Vector3(0, 1.45, 0)
	var destination := candidate.global_position + Vector3(0, 1.15, 0)
	var query := PhysicsRayQueryParameters3D.create(origin, destination, 1 | 2)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit["collider"] == candidate

func _server_attack() -> void:
	if target == null or not _has_line_of_sight(target):
		return
	var origin := global_position + Vector3(0, 1.35, 0) - global_transform.basis.z * 0.45
	var destination := target.global_position + Vector3(0, 1.1, 0)
	var spread := deg_to_rad(data.attack_spread_degrees)
	destination += Vector3(randf_range(-spread, spread), randf_range(-spread, spread), randf_range(-spread, spread)) * origin.distance_to(destination)
	_sync_enemy_fire.rpc(origin, destination)
	_play_enemy_fire(origin)
	EffectsManager.spawn_tracer(origin, destination, Color(1.0, 0.42, 0.12))
	var query := PhysicsRayQueryParameters3D.create(origin, destination, 1 | 2)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit["collider"] == target:
		NetworkManager.server_apply_damage(target.peer_id, data.attack_damage, "enemy")

func _move_to(destination: Vector3, speed: float, delta: float) -> void:
	# Avoid rebuilding every AI path on every physics tick. Repath at a bounded rate,
	# or when the destination has moved significantly (mobile CPU/GPU safe).
	_repath_elapsed += delta
	if _repath_elapsed >= 0.30 or _last_navigation_target.distance_to(destination) > 1.25:
		navigation_agent.target_position = destination
		_last_navigation_target = destination
		_repath_elapsed = 0.0
	var next_position := navigation_agent.get_next_path_position()
	var direction := next_position - global_position
	direction.y = 0.0
	if direction.length_squared() < 0.05:
		direction = destination - global_position
		direction.y = 0.0
	if direction.length_squared() > 0.01:
		direction = direction.normalized()
		var target_yaw := atan2(-direction.x, -direction.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-delta * 8.0))
		velocity.x = move_toward(velocity.x, direction.x * speed, 8.0 * delta)
		velocity.z = move_toward(velocity.z, direction.z * speed, 8.0 * delta)
	_apply_gravity(delta)
	move_and_slide()

func _face_target(weight: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var direction := target.global_position - global_position
	direction.y = 0.0
	if direction.length_squared() < 0.01:
		return
	var wanted_yaw := atan2(-direction.x, -direction.z)
	rotation.y = lerp_angle(rotation.y, wanted_yaw, clampf(weight * get_physics_process_delta_time(), 0.0, 1.0))

func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	elif velocity.y < 0.0:
		velocity.y = -0.5

func _find_cover_point() -> Node3D:
	var best: Node3D
	var best_distance := 18.0
	for node: Node in get_tree().get_nodes_in_group("cover_points"):
		var point := node as Node3D
		if point == null:
			continue
		var distance := global_position.distance_to(point.global_position)
		if distance < best_distance:
			best_distance = distance
			best = point
	return best

func _update_animation() -> void:
	if dead:
		animation_state = &"die"
	elif state == State.ATTACK:
		animation_state = &"holding-both-shoot"
	elif state == State.DETECTION:
		animation_state = &"idle"
	else:
		var speed := Vector2(velocity.x, velocity.z).length()
		if speed > 2.7:
			animation_state = &"sprint"
		elif speed > 0.25:
			animation_state = &"walk"
		else:
			animation_state = &"idle"
	_set_animation(animation_state)

func _update_remote(delta: float) -> void:
	global_position = global_position.lerp(remote_position, 1.0 - exp(-delta * 12.0))
	rotation.y = lerp_angle(rotation.y, remote_yaw, 1.0 - exp(-delta * 12.0))
	_set_animation(remote_animation)

func _set_animation(animation_name: StringName) -> void:
	if animation_player == null:
		return
	if not animation_player.has_animation(animation_name):
		animation_name = &"idle"
	if animation_player.current_animation != animation_name:
		animation_player.play(animation_name, 0.16)

func _build_visual() -> void:
	var soldier := SOLDIER_SCENE.instantiate() as Node3D
	soldier.scale = Vector3.ONE * 2.55
	# Match player orientation: imported soldier asset faces +Z.
	soldier.rotation.y = PI
	visual_root.add_child(soldier)
	var animations := soldier.find_children("*", "AnimationPlayer", true, false)
	if not animations.is_empty():
		animation_player = animations[0] as AnimationPlayer
	for mesh_node: Node in soldier.find_children("*", "MeshInstance3D", true, false):
		var mesh := mesh_node as GeometryInstance3D
		mesh.visibility_range_end = 95.0
		mesh.visibility_range_end_margin = 8.0
		mesh.lod_bias = 1.2
	var hostile_overlay := StandardMaterial3D.new()
	hostile_overlay.albedo_color = Color(0.7, 0.08, 0.04, 0.2)
	hostile_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hostile_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for mesh_node: Node in soldier.find_children("*", "MeshInstance3D", true, false):
		(mesh_node as MeshInstance3D).material_overlay = hostile_overlay
	health_label = Label3D.new()
	health_label.name = "EnemyHealthLabel"
	health_label.text = "100 HP"
	health_label.position = Vector3(0, 2.28, 0)
	health_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	health_label.font_size = 22
	health_label.pixel_size = 0.004
	health_label.modulate = Color(0.45, 1.0, 0.45)
	add_child(health_label)
	_update_health_label(health)
	var label := Label3D.new()
	label.text = "HOSTILE"
	label.position = Vector3(0, 2.0, 0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 24
	label.pixel_size = 0.004
	label.modulate = Color(1.0, 0.32, 0.2)
	add_child(label)

@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_replica(world_position: Vector3, yaw: float, new_health: float, new_state: int, animation: StringName) -> void:
	remote_position = world_position
	remote_yaw = yaw
	remote_health = new_health
	_update_health_label(new_health)
	state = new_state
	remote_animation = animation
	if new_health <= 0.0:
		dead = true
		collision_layer = 0

@rpc("authority", "call_remote", "reliable")
func _sync_death() -> void:
	dead = true
	_update_health_label(0.0)
	state = State.DEAD
	collision_layer = 0
	_set_animation(&"die")

@rpc("authority", "call_remote", "unreliable")
func _sync_enemy_fire(origin: Vector3, destination: Vector3) -> void:
	_play_enemy_fire(origin)
	EffectsManager.spawn_tracer(origin, destination, Color(1.0, 0.42, 0.12))

func _play_enemy_fire(origin: Vector3) -> void:
	EffectsManager.play_3d("res://assets/audio/rifle_shot.wav", origin, -2.0, 0.92)

func _update_health_label(value: float) -> void:
	if not is_instance_valid(health_label):
		return
	var percent := clampf(value / maxf(data.max_health, 1.0), 0.0, 1.0)
	health_label.text = "HP %d%%" % roundi(percent * 100.0)
	health_label.modulate = Color(1.0 - percent, percent, 0.12)
	health_label.visible = value > 0.0
